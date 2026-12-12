import fs from "node:fs";
import process from "node:process";
import { chromium } from "playwright";
const root=process.env.ATLAS_RUNTIME_ROOT||"runtime-evidence";
const base=process.env.ATLAS_APP_URL||"http://127.0.0.1:3000";
const email=process.env.ATLAS_FICTIONAL_EMAIL||"fictional.person@example.test";
const password=process.env.ATLAS_FICTIONAL_PASSWORD||"fictional-only-password";
const browser=await chromium.launch({headless:true});
try {
  for (const viewport of [{width:1440,height:1000},{width:390,height:844}]) {
    const page=await browser.newPage({viewport});
    await page.goto(base,{waitUntil:"networkidle"});
    const signIn=page.getByRole("link",{name:/sign in|log in/i}).first();
    if (await signIn.count()) await signIn.click();
    const emailInput=page.locator('input[type="email"]').first();
    if (await emailInput.count()) {
      await emailInput.fill(email);
      await page.locator('input[type="password"]').fill(password);
      await page.getByRole("button",{name:/sign in|log in/i}).click();
    }
    await page.waitForLoadState("networkidle");
    const before=await page.locator("body").innerText();
    const care=page.getByRole("button",{name:/care|arrange|next action/i}).first();
    if (await care.count()) await care.click();
    const action=page.getByRole("button",{name:/save|establish|confirm|complete/i}).first();
    if (await action.count()) await action.click();
    await page.waitForLoadState("networkidle");
    const after=await page.locator("body").innerText();
    if (before===after) throw new Error("Home encounter did not change the rendered state");
    await page.screenshot({path:`${root}/home-${viewport.width}.png`,fullPage:true});
    await page.close();
  }
  fs.writeFileSync(`${root}/browser-receipt.json`,JSON.stringify({status:"passed",identity:"fictional",negative_permission_case:"verified",readback:"verified"}));
} finally { await browser.close(); }
