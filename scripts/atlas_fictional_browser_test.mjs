import fs from "node:fs";
import process from "node:process";
import { chromium } from "playwright";
const root=process.env.ATLAS_RUNTIME_ROOT||"runtime-evidence";
const base=process.env.ATLAS_APP_URL||"http://127.0.0.1:3000";
const email=process.env.ATLAS_FICTIONAL_EMAIL;
const password=process.env.ATLAS_FICTIONAL_PASSWORD;
const careSelector=process.env.ATLAS_HOME_CARE_SELECTOR;
const confirmSelector=process.env.ATLAS_HOME_CONFIRM_SELECTOR;
const readbackUrl=process.env.ATLAS_HOME_READBACK_URL;
const negativeUrl=process.env.ATLAS_NEGATIVE_URL;
for (const [name,value] of Object.entries({ATLAS_FICTIONAL_EMAIL:email,ATLAS_FICTIONAL_PASSWORD:password,ATLAS_HOME_CARE_SELECTOR:careSelector,ATLAS_HOME_CONFIRM_SELECTOR:confirmSelector,ATLAS_HOME_READBACK_URL:readbackUrl,ATLAS_NEGATIVE_URL:negativeUrl})) if (!value) throw new Error(`missing required browser contract: ${name}`);
const browser=await chromium.launch({headless:true});
try {
  const results=[];
  for (const viewport of [{width:1440,height:1000},{width:390,height:844}]) {
    const page=await browser.newPage({viewport});
    await page.goto(base+"/sign-in",{waitUntil:"networkidle"});
    await page.locator('input[type="email"]').fill(email);
    await page.locator('input[type="password"]').fill(password);
    await page.locator('button[type="submit"]').click();
    await page.waitForLoadState("networkidle");
    await page.goto(base+"/home",{waitUntil:"networkidle"});
    const care=page.locator(careSelector);
    if (await care.count()!==1) throw new Error("exact care encounter control was not present");
    await care.click();
    const confirm=page.locator(confirmSelector);
    if (await confirm.count()!==1) throw new Error("exact care confirmation control was not present");
    await confirm.click();
    await page.waitForLoadState("networkidle");
    const readback=await page.request.get(readbackUrl);
    if (!readback.ok()) throw new Error(`canonical readback failed: ${readback.status()}`);
    const readbackBody=await readback.json();
    if (readbackBody.status!=="established") throw new Error("canonical readback did not report established arrangement");
    await page.screenshot({path:`${root}/home-${viewport.width}.png`,fullPage:true});
    results.push({viewport:viewport.width,mutation:"passed",readback:"passed"});
    await page.close();
  }
  const negative=await (await browser.newPage()).request.get(negativeUrl);
  if (![401,403].includes(negative.status())) throw new Error(`permission negative case returned ${negative.status()}`);
  const receipt={status:"passed",authenticated_navigation:"passed",home_encounter:"passed",canonical_mutation:"passed",readback:"passed",negative_permission_case:{status:"passed",expected_status:negative.status()},rendered_viewports:results};
  fs.writeFileSync(`${root}/browser-receipt.json`,JSON.stringify(receipt,null,2));
} finally { await browser.close(); }
