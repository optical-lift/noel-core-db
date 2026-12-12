import fs from "node:fs";
import process from "node:process";
import { chromium } from "playwright";
const root=process.env.ATLAS_RUNTIME_ROOT||"runtime-evidence";
const base=process.env.ATLAS_APP_URL||"http://127.0.0.1:3000";
const supabaseUrl=process.env.ATLAS_DISPOSABLE_SUPABASE_URL;
const anon=process.env.ATLAS_DISPOSABLE_ANON_KEY;
const email=process.env.ATLAS_FICTIONAL_EMAIL;
const outsiderEmail=process.env.ATLAS_FICTIONAL_OUTSIDER_EMAIL;
const password=process.env.ATLAS_FICTIONAL_PASSWORD;
const writerUrl=process.env.ATLAS_HOUSEHOLD_WRITER_URL;
const readbackUrl=process.env.ATLAS_HOME_READBACK_URL;
for (const [name,value] of Object.entries({ATLAS_DISPOSABLE_SUPABASE_URL:supabaseUrl,ATLAS_DISPOSABLE_ANON_KEY:anon,ATLAS_FICTIONAL_EMAIL:email,ATLAS_FICTIONAL_OUTSIDER_EMAIL:outsiderEmail,ATLAS_FICTIONAL_PASSWORD:password,ATLAS_HOUSEHOLD_WRITER_URL:writerUrl,ATLAS_HOME_READBACK_URL:readbackUrl})) if (!value) throw new Error(`missing required browser contract: ${name}`);
async function signedSession(page,who){
  const result=await page.evaluate(async ({url,anon,email,password})=>{
    const response=await fetch(url+"/auth/v1/token?grant_type=password",{method:"POST",headers:{"apikey":anon,"content-type":"application/json"},body:JSON.stringify({email,password})});
    return {status:response.status,body:await response.json()};
  },{url:supabaseUrl,anon,email:who,password});
  if(result.status!==200||!result.body.access_token)throw new Error("fictional signed password session failed");
  await page.evaluate(value=>{for(const key of ["sb-127-auth-token","sb-localhost-auth-token","sb-127-0-0-1-auth-token"])localStorage.setItem(key,value)},JSON.stringify(result.body));
  return result.body.access_token;
}
async function readSetup(request,token){
  const response=await request.post(readbackUrl,{headers:{"apikey":anon,"authorization:`Bearer ${token}`"},data:{}});
  if(!response.ok())throw new Error(`canonical Household read failed: ${response.status()}`);
  return response.json();
}
const browser=await chromium.launch({headless:true});
try {
  const context=await browser.newContext({viewport:{width:1440,height:1000}});
  const page=await context.newPage();
  const token=await signedSession(page,email);
  await page.goto(base,{waitUntil:"networkidle"});
  const household=page.getByRole("button",{name:/Household work/i}).first();
  if(await household.count()!==1)throw new Error("actual Household work navigation was not present");
  await household.click();
  const manual=page.locator("summary").filter({hasText:"Choose a weekday myself (manual override)"});
  if(await manual.count()!==1)throw new Error("actual Household care encounter was not present");
  await manual.click();
  const title="Fictional weekly household care "+Date.now();
  let requestPayload=null,writerReceipt=null;
  page.on("request",request=>{if(request.url().includes("/rpc/principal_upsert_household_rhythm_api_v1")&&request.method()==="POST"){try{requestPayload=request.postDataJSON()}catch{}}});
  page.on("response",async response=>{if(response.url().includes("/rpc/principal_upsert_household_rhythm_api_v1")&&response.request().method()==="POST"){try{writerReceipt=await response.json()}catch{}}});
  await page.getByLabel("Package").selectOption("household.cleaning");
  await page.getByLabel("What repeats?").fill(title);
  await page.getByLabel("Every").selectOption("5");
  await page.getByLabel("Estimated minutes").fill("30");
  await page.getByRole("button",{name:"Save weekly work",exact:true}).click();
  await page.waitForTimeout(500);
  if(!writerReceipt?.contractVersion||writerReceipt.contractVersion!=="principal_household_rhythm_authoring_v1"||!writerReceipt.rhythm?.id)throw new Error("writer receipt did not satisfy exact contract");
  const setup=await readSetup(page.request,token);
  const rhythms=setup.rhythms||[];
  const found=rhythms.find(x=>x.id===writerReceipt.rhythm.id&&x.stableKey===writerReceipt.rhythm.stable_key);
  if(!found)throw new Error("fresh canonical Household read did not contain returned rhythm identity");
  await page.reload({waitUntil:"networkidle"});
  if(!(await page.getByText(title,{exact:true}).count()))throw new Error("reload did not present established arrangement");
  await page.screenshot({path:`${root}/home-desktop.png`,fullPage:true});
  const mobile=await browser.newPage({viewport:{width:390,height:844}});
  await signedSession(mobile,email); await mobile.goto(base,{waitUntil:"networkidle"});
  if(!(await mobile.getByText(title,{exact:true}).count()))throw new Error("mobile Home did not present established arrangement");
  await mobile.screenshot({path:`${root}/home-mobile.png`,fullPage:true});
  const outsider=await browser.newPage({viewport:{width:390,height:844}});
  const outsiderToken=await signedSession(outsider,outsiderEmail);
  const denied=await outsider.request.post(writerUrl,{headers:{"apikey":anon,"authorization:`Bearer ${outsiderToken}`},data:requestPayload});
  if(denied.ok())throw new Error("second signed fictional Person was allowed to mutate Household rhythm");
  const after=await readSetup(outsider.request,token);
  if(!(after.rhythms||[]).some(x=>x.id===writerReceipt.rhythm.id&&x.stableKey===writerReceipt.rhythm.stable_key))throw new Error("authorized arrangement disappeared after denial check");
  const receipt={status:"passed",authenticated_navigation:"passed",home_encounter:"passed",writer_contract:"passed",rhythm_id:writerReceipt.rhythm.id,canonical_readback:"passed",reload_presentation:"passed",rendered_viewports:["desktop","mobile"],negative_signed_person:{status:"passed",http_status:denied.status()}};
  fs.writeFileSync(`${root}/browser-receipt.json`,JSON.stringify(receipt,null,2));
} finally { await browser.close(); }
