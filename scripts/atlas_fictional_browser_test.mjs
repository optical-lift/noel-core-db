import fs from "node:fs";
import process from "node:process";
import { chromium } from "playwright";
const root=process.env.ATLAS_RUNTIME_ROOT||"runtime-evidence";
const base=process.env.ATLAS_APP_URL||"http://127.0.0.1:3000";
const supabaseUrl=process.env.ATLAS_DISPOSABLE_SUPABASE_URL;
const anon=process.env.ATLAS_DISPOSABLE_ANON_KEY;
const email=process.env.ATLAS_FICTIONAL_EMAIL;
const password=process.env.ATLAS_FICTIONAL_PASSWORD;
const careSelector=process.env.ATLAS_HOME_CARE_SELECTOR;
const confirmSelector=process.env.ATLAS_HOME_CONFIRM_SELECTOR;
const readbackUrl=process.env.ATLAS_HOME_READBACK_URL;
const negativeUrl=process.env.ATLAS_NEGATIVE_URL;
for (const [name,value] of Object.entries({ATLAS_DISPOSABLE_SUPABASE_URL:supabaseUrl,ATLAS_DISPOSABLE_ANON_KEY:anon,ATLAS_FICTIONAL_EMAIL:email,ATLAS_FICTIONAL_PASSWORD:password,ATLAS_HOME_CARE_SELECTOR:careSelector,ATLAS_HOME_CONFIRM_SELECTOR:confirmSelector,ATLAS_HOME_READBACK_URL:readbackUrl,ATLAS_NEGATIVE_URL:negativeUrl})) if (!value) throw new Error(`missing required browser contract: ${name}`);
const browser=await chromium.launch({headless:true});
try {
  const results=[];
  for (const viewport of [{width:1440,height:1000},{width:390,height:844}]) {
    const page=await browser.newPage({viewport});
    await page.goto(base,{waitUntil:"domcontentloaded"});
    const session=await page.evaluate(async ({url,anon,email,password})=>{
      const response=await fetch(url+"/auth/v1/token?grant_type=password",{method:"POST",headers:{"apikey":anon,"content-type":"application/json"},body:JSON.stringify({email,password})});
      return {status:response.status,body:await response.json()};
    },{url:supabaseUrl,anon,email,password});
    if (session.status!==200 || !session.body.access_token) throw new Error("fictional signed password session failed");
    const serialized=JSON.stringify(session.body);
    await page.evaluate(value=>{
      for (const key of ["sb-127-auth-token","sb-localhost-auth-token","sb-127-0-0-1-auth-token"]) localStorage.setItem(key,value);
    },serialized);
    await page.goto(base,{waitUntil:"networkidle"});
    const care=page.locator(careSelector);
    if (await care.count()!==1) throw new Error("exact care encounter control was not present");
    await care.click();
    const confirm=page.locator(confirmSelector);
    if (await confirm.count()!==1) throw new Error("exact care confirmation control was not present");
    await confirm.click();
    await page.waitForLoadState("networkidle");
    const readback=await page.request.post(readbackUrl,{headers:{"apikey":anon,"authorization":`Bearer ${session.body.access_token}`},data:{}});
    if (!readback.ok()) throw new Error(`canonical readback failed: ${readback.status()}`);
    const readbackBody=await readback.json();
    if (readbackBody.status!=="established") throw new Error("canonical readback did not report established arrangement");
    await page.screenshot({path:`${root}/home-${viewport.width}.png`,fullPage:true});
    results.push({viewport:viewport.width,mutation:"passed",readback:"passed"});
    await page.close();
  }
  const negative=await (await browser.newPage()).request.post(negativeUrl,{headers:{"apikey":anon},data:{}});
  if (![401,403].includes(negative.status())) throw new Error(`permission negative case returned ${negative.status()}`);
  const receipt={status:"passed",authenticated_navigation:"passed",home_encounter:"passed",canonical_mutation:"passed",readback:"passed",negative_permission_case:{status:"passed",expected_status:negative.status()},rendered_viewports:results};
  fs.writeFileSync(`${root}/browser-receipt.json`,JSON.stringify(receipt,null,2));
} finally { await browser.close(); }
