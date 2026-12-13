import fs from "node:fs";
import { chromium } from "playwright";
const root=process.env.ATLAS_RUNTIME_ROOT||"runtime-evidence";
const base=process.env.ATLAS_APP_URL||"http://127.0.0.1:3000";
const supabaseUrl=process.env.ATLAS_DISPOSABLE_SUPABASE_URL;
const anon=process.env.ATLAS_DISPOSABLE_ANON_KEY;
const email=process.env.ATLAS_FICTIONAL_EMAIL;
const outsiderEmail=process.env.ATLAS_FICTIONAL_OUTSIDER_EMAIL;
const password=process.env.ATLAS_FICTIONAL_PASSWORD;
const writerUrl=process.env.ATLAS_HOUSEHOLD_WRITER_URL||supabaseUrl+"/rest/v1/rpc/principal_upsert_household_rhythm_api_v1";
const readbackUrl=process.env.ATLAS_HOME_READBACK_URL||supabaseUrl+"/rest/v1/rpc/personal_setup_self_api_v1";
for(const [n,v] of Object.entries({ATLAS_DISPOSABLE_SUPABASE_URL:supabaseUrl,ATLAS_DISPOSABLE_ANON_KEY:anon,ATLAS_FICTIONAL_EMAIL:email,ATLAS_FICTIONAL_OUTSIDER_EMAIL:outsiderEmail,ATLAS_FICTIONAL_PASSWORD:password}))if(!v)throw new Error("missing browser contract: "+n);
const headers=(token)=>({"apikey":anon,"Authorization":"Bearer "+token,"content-type":"application/json"});
async function tokenFor(page,who){const r=await page.evaluate(async({url,anon,email,password})=>{const x=await fetch(url+"/auth/v1/token?grant_type=password",{method:"POST",headers:{"apikey":anon,"content-type":"application/json"},body:JSON.stringify({email,password})});return {status:x.status,body:await x.json()};},{url:supabaseUrl,anon,email:who,password});if(r.status!==200||!r.body.access_token)throw new Error("signed fictional session failed");await page.evaluate(v=>{for(const key of ["sb-localhost-auth-token","sb-127-0-0-1-auth-token","sb-127-auth-token"])localStorage.setItem(key,v)},JSON.stringify(r.body));return r.body.access_token}
async function read(request,token){const r=await request.post(readbackUrl,{headers:headers(token),data:{}});if(!r.ok())throw new Error("canonical Household read failed: "+r.status());return r.json()}
const browser=await chromium.launch({headless:true});
try{
 const context=await browser.newContext({viewport:{width:1440,height:1000}}),page=await context.newPage();
 const token=await tokenFor(page,email); await page.goto(base,{waitUntil:"networkidle"});
 const indexNav=page.getByRole("button",{name:"Index · up one level",exact:true}); if(await indexNav.count()!==1)throw new Error("ordinary Index navigation absent"); await indexNav.click();\n const expandHome=page.getByRole("button",{name:"Expand Household work",exact:true}); if(await expandHome.count()===1)await expandHome.click(); else if(await page.getByRole("button",{name:"Collapse Household work",exact:true}).count()!==1)throw new Error("Household work Index category absent");\n const householdPage=page.getByRole("button",{name:"Open Household work page",exact:true}); if(await householdPage.count()!==1)throw new Error("authorized Household work page absent from Index"); await householdPage.click();
 const manual=page.locator("summary").filter({hasText:"Choose a weekday myself (manual override)"}); if(await manual.count()!==1)throw new Error("manual weekday encounter absent"); await manual.click();
 const title="Fictional weekly household care "+Date.now(); let sent=null,receipt=null;
 page.on("request",r=>{if(r.url().includes("principal_upsert_household_rhythm_api_v1")&&r.method()==="POST")try{sent=r.postDataJSON()}catch{}});
 page.on("response",async r=>{if(r.url().includes("principal_upsert_household_rhythm_api_v1")&&r.request().method()==="POST")try{receipt=await r.json()}catch{}});
 await page.getByLabel("Package").selectOption("household.cleaning"); await page.getByLabel("What repeats?").fill(title); await page.getByLabel("Every").selectOption("5"); await page.getByLabel("Estimated minutes").fill("30"); await page.getByRole("button",{name:"Save weekly work",exact:true}).click(); await page.waitForTimeout(700);
 if(receipt?.contractVersion!=="principal_household_rhythm_authoring_v1"||!receipt.rhythm?.id||!receipt.rhythm?.stable_key)throw new Error("writer receipt contract failed");
 const setup=await read(page.request,token); if(!(setup.rhythms||[]).some(x=>x.id===receipt.rhythm.id&&x.stableKey===receipt.rhythm.stable_key))throw new Error("canonical readback identity failed");
 if(!sent||typeof sent!=="object")throw new Error("writer request payload was not captured");
 const beforeState=(setup.rhythms||[]).map(x=>({id:x.id,stableKey:x.stableKey})).sort((a,b)=>String(a.id).localeCompare(String(b.id))||String(a.stableKey).localeCompare(String(b.stableKey)));
 await page.reload({waitUntil:"networkidle"}); if(await page.getByText(title,{exact:true}).count()!==1)throw new Error("reload presentation failed");
 fs.mkdirSync(root,{recursive:true}); await page.screenshot({path:root+"/home-desktop.png",fullPage:true});
 const mobile=await browser.newPage({viewport:{width:390,height:844}}); await tokenFor(mobile,email); await mobile.goto(base,{waitUntil:"networkidle"}); if(await mobile.getByText(title,{exact:true}).count()!==1)throw new Error("mobile presentation failed"); await mobile.screenshot({path:root+"/home-mobile.png",fullPage:true});
 const outsider=await browser.newPage({viewport:{width:390,height:844}}), outsiderToken=await tokenFor(outsider,outsiderEmail); const denied=await outsider.request.post(writerUrl,{headers:headers(outsiderToken),data:sent}); if(denied.ok())throw new Error("signed outsider mutation was allowed"); const after=await read(outsider.request,token); const afterState=(after.rhythms||[]).map(x=>({id:x.id,stableKey:x.stableKey})).sort((a,b)=>String(a.id).localeCompare(String(b.id))||String(a.stableKey).localeCompare(String(b.stableKey))); if(JSON.stringify(afterState)!==JSON.stringify(beforeState))throw new Error("signed outsider denial changed Household rhythm state");
 fs.writeFileSync(root+"/browser-receipt.json",JSON.stringify({status:"passed",authenticated_navigation:"passed",home_encounter:"passed",writer_contract:"principal_household_rhythm_authoring_v1",rhythm_id:receipt.rhythm.id,stable_key:receipt.rhythm.stable_key,canonical_readback:"passed",reload_presentation:"passed",viewports:["desktop","mobile"],signed_permission_negative:"denied_without_state_change"},null,2));
}finally{await browser.close()}
