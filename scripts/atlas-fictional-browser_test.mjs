import fs from "node:fs";
import crypto from "node:crypto";
import { chromium } from "playwright";
import { mailpitMessageHasRecipient, mailpitOtpFromMessage } from "./atlas-mailpit-otp.mjs";
const root=process.env.ATLAS_RUNTIME_ROOT||"runtime-evidence";
const base=process.env.ATLAS_APP_URL||"http://127.0.0.1:3000";
const supabaseUrl=process.env.ATLAS_DISPOSABLE_SUPABASE_URL;
const anon=process.env.ATLAS_DISPOSABLE_ANON_KEY;
const email=process.env.ATLAS_FICTIONAL_EMAIL;
const accessCode=process.env.ATLAS_FICTIONAL_ACCESS_CODE;
const outsiderEmail=process.env.ATLAS_FICTIONAL_OUTSIDER_EMAIL;
const outsiderCode=process.env.ATLAS_FICTIONAL_OUTSIDER_ACCESS_CODE;
const mailpit=process.env.ATLAS_MAILPIT_URL||"http://127.0.0.1:54324";
for(const [n,v] of Object.entries({ATLAS_DISPOSABLE_SUPABASE_URL:supabaseUrl,ATLAS_DISPOSABLE_ANON_KEY:anon,ATLAS_FICTIONAL_EMAIL:email,ATLAS_FICTIONAL_ACCESS_CODE:accessCode,ATLAS_FICTIONAL_OUTSIDER_EMAIL:outsiderEmail,ATLAS_FICTIONAL_OUTSIDER_ACCESS_CODE:outsiderCode}))if(!v)throw new Error("missing browser contract: "+n);
const headers=token=>({apikey:anon,Authorization:"Bearer "+token,"content-type":"application/json"});
async function mailpitOtpFor(recipient){
 const deadline=Date.now()+45000;
 while(Date.now()<deadline){
  const listResponse=await fetch(mailpit+"/api/v1/messages?limit=100");
  if(!listResponse.ok)throw new Error("local OTP mailbox unavailable");
  const packet=await listResponse.json();
  const messages=Array.isArray(packet.messages)?packet.messages:[];
  const match=messages.find(message=>mailpitMessageHasRecipient(message,recipient));
  if(match){
   const id=match.ID||match.Id||match.id||match.MessageID;
   if(!id)throw new Error("local OTP message identity missing");
   const response=await fetch(mailpit+"/api/v1/message/"+encodeURIComponent(id));
   if(!response.ok)throw new Error("local OTP message read failed");
   return mailpitOtpFromMessage(await response.json());
  }
  await new Promise(resolve=>setTimeout(resolve,250));
 }
 throw new Error("local OTP message did not arrive");
}
async function accessToken(page){
 const token=await page.evaluate(()=>{
  for(let i=0;i<localStorage.length;i++){
   const key=localStorage.key(i)||"";
   if(!key.startsWith("sb-")||!key.endsWith("-auth-token"))continue;
   try{
    const value=JSON.parse(localStorage.getItem(key)||"null");
    const session=value?.currentSession||value;
    if(typeof session?.access_token==="string")return session.access_token;
   }catch{}
  }
  return "";
 });
 if(!token)throw new Error("Atlas UI did not retain a verified signed session");
 return token;
}
async function signInAndEstablish(page,who,code,name){
 await page.goto(base,{waitUntil:"domcontentloaded"});
 const trigger=page.getByRole("button",{name:"Have an Atlas access code?",exact:true});
 await trigger.waitFor({state:"visible",timeout:30000});await trigger.click();
 await page.getByLabel("Your Atlas email",{exact:true}).fill(who);
 await page.getByLabel("Complimentary access code",{exact:true}).fill(code);
 const otpField=page.getByLabel("Email verification code",{exact:true});
 await otpField.waitFor({state:"visible",timeout:30000});
 const otp=await mailpitOtpFor(who);
 await otpField.fill(otp);
 await page.getByRole("button",{name:"Verify code →",exact:true}).click();
 const visibleName=page.locator('input[aria-label="Your name"]:visible');
 await visibleName.waitFor({state:"visible",timeout:45000});
 if(await visibleName.count()!==1)throw new Error("Bookplate must expose exactly one visible name field");
 await visibleName.fill(name);
 const continueButton=page.locator("button:visible").filter({hasText:/^continue →$/});
 if(await continueButton.count()!==1)throw new Error("Bookplate must expose exactly one visible continue control");
 await continueButton.click();
 // The Product Journey may present the optional email-source question before
 // the guided-pass pause control. That encounter exposes the same governed
 // Pause Foundry action; use it to save the real stopping point and open Index.
 const pauseFoundry=page.locator('[aria-label="Optional personal email connection"] button[aria-label="Pause Foundry"]:visible');
 const index=page.getByRole("button",{name:"Index · up one level",exact:true});
 await pauseFoundry.waitFor({state:"visible",timeout:45000});
 if(await pauseFoundry.count()!==1)throw new Error("Foundry must expose exactly one visible governed pause control");
 await pauseFoundry.click();
 try{await index.waitFor({state:"visible",timeout:45000});}
 catch{
  const visibleState=await page.evaluate(()=>({
   pathname:location.pathname,
   foundryPauseButtons:[...document.querySelectorAll('button[aria-label="Pause Foundry"]')].filter(x=>x.getClientRects().length>0).length,
   guidedPauseButtons:[...document.querySelectorAll('button[aria-label="Pause guided pass"]')].filter(x=>x.getClientRects().length>0).length,
   indexButtons:[...document.querySelectorAll('button[aria-label="Index · up one level"]')].filter(x=>x.getClientRects().length>0).length,
   visibleAlerts:[...document.querySelectorAll('[role="alert"]')].filter(x=>x.getClientRects().length>0).length,
   visibleStatuses:[...document.querySelectorAll('[role="status"]')].filter(x=>x.getClientRects().length>0).length,
   visibleNameFields:[...document.querySelectorAll('input[aria-label="Your name"]')].filter(x=>x.getClientRects().length>0).length,
  }));
  await page.screenshot({path:root+"/bookplate-transition-failure.png"});
  fs.writeFileSync(root+"/bookplate-transition-diagnostic.json",JSON.stringify(visibleState,null,2));
  throw new Error("Governed Foundry pause did not return to ordinary Index: "+JSON.stringify(visibleState));
 }
 return accessToken(page);
}
async function rpc(request,token,name,payload){
 const response=await request.post(supabaseUrl+"/rest/v1/rpc/"+name,{headers:headers(token),data:payload});
 let data={};try{data=await response.json()}catch{}
 return {response,data};
}
async function read(request,token){
 const result=await rpc(request,token,"personal_setup_self_api_v1",{});
 if(!result.response.ok())throw new Error("canonical Household read failed: "+result.response.status());
 if(result.data.contractVersion!=="personal_setup_self_api_v1"||!result.data.household?.id||!Array.isArray(result.data.rhythms))throw new Error("canonical Household read contract failed");
 return result.data;
}
async function authUser(request,token){
 const response=await request.get(supabaseUrl+"/auth/v1/user",{headers:headers(token)});
 if(!response.ok())throw new Error("GoTrue rejected the signed browser session: "+response.status());
 const user=await response.json();
 if(typeof user.id!=="string"||!user.email_confirmed_at)throw new Error("verified GoTrue user identity was not established");
 return user.id;
}
async function openHouseholdWork(page){
 const indexNav=page.getByRole("button",{name:"Index · up one level",exact:true});
 if(await indexNav.count()!==1)throw new Error("ordinary Index navigation absent");
 await indexNav.click();
 // The signed notebook Index exposes the existing Home section, not a
 // fabricated "Household work" category. Open that canonical Home page;
 // Household work is the adjacent, already-composed operation page.
 const expandHome=page.getByRole("button",{name:"Expand Home",exact:true});
 if(await expandHome.count()===1)await expandHome.click();
 else if(await page.getByRole("button",{name:"Collapse Home",exact:true}).count()!==1)throw new Error("authorized Home Index section absent");
 const pageEntry=page.getByRole("button",{name:"Open Home page",exact:true});
 if(await pageEntry.count()!==1)throw new Error("canonical Home page entry absent from Index");
 await pageEntry.click();
 const workPage=page.getByRole("article",{name:"Household work",exact:true});
 if(await workPage.count()!==1)throw new Error("Household work companion page absent after opening Home");
 await workPage.waitFor({state:"visible"});
}
const browser=await chromium.launch({headless:true});
try{
 fs.mkdirSync(root,{recursive:true});
 const context=await browser.newContext({viewport:{width:1440,height:1000}});
 const page=await context.newPage();
 const token=await signInAndEstablish(page,email,accessCode,"Fictional Atlas Person");
 const outsider=await browser.newPage({viewport:{width:390,height:844}});
 const outsiderToken=await signInAndEstablish(outsider,outsiderEmail,outsiderCode,"Fictional Atlas Guest");
 const [ownerAuthUser,outsiderAuthUser]=await Promise.all([
  authUser(page.request,token),authUser(outsider.request,outsiderToken),
 ]);
 if(ownerAuthUser===outsiderAuthUser)throw new Error("independent OTP flows did not produce distinct signed GoTrue Persons");
 const inviteMember=await rpc(page.request,token,"personal_household_upsert_member_self_api_v1",{
  p_input:{displayName:"Fictional invited member",relationship:"household member",requestKey:crypto.randomUUID()},
 });
 if(!inviteMember.response.ok()||inviteMember.data.ok!==true||!inviteMember.data.member?.id)throw new Error("canonical Household member creation failed");
 const memberId=inviteMember.data.member.id;
 const createdInvite=await rpc(page.request,token,"household_identity_invite_create_self_api_v1",{p_member_id:memberId});
 const inviteToken=createdInvite.data?.token;
 if(!createdInvite.response.ok()||createdInvite.data.ok!==true||typeof inviteToken!=="string"||!/^[0-9a-f]{64}$/.test(inviteToken))throw new Error("canonical Household identity invitation creation failed");
 const preview=await rpc(outsider.request,outsiderToken,"household_identity_invite_preview_self_api_v1",{p_token:inviteToken});
 if(!preview.response.ok()||preview.data.ok!==true||preview.data.state!=="pending"||preview.data.accessGranted!==false)throw new Error("independent signed Person invitation preview failed");
 const accepted=await rpc(outsider.request,outsiderToken,"household_identity_invite_accept_self_api_v1",{p_token:inviteToken});
 if(!accepted.response.ok()||accepted.data.ok!==true||accepted.data.state!=="connected"||accepted.data.accessGranted!==false||accepted.data.notebookMerged!==false||accepted.data.householdMemberModified!==false)throw new Error("independent signed Person invitation acceptance failed");
 fs.writeFileSync(root+"/identity_receipt.json",JSON.stringify({
  status:"passed",identities:[crypto.createHash("sha256").update(ownerAuthUser).digest("hex"),crypto.createHash("sha256").update(outsiderAuthUser).digest("hex")],
  signed:"Atlas email OTP UI",admission:"local disposable code redeemed by Atlas UI",bookplate:"captured through Atlas UI",guided_pass:"paused through Atlas UI",otp_persisted:false
 },null,2));
 fs.writeFileSync(root+"/household_receipt.json",JSON.stringify({
  status:"passed",member_created:"canonical_signed_rpc",invitation_created:"canonical_signed_rpc",
  preview:"independent_signed_person",accept:"connected",accessGranted:false,notebookMerged:false,
  householdMemberModified:false,token_persisted:false
 },null,2));
 const ownerBefore=await read(page.request,token);
 const outsiderSetup=await read(outsider.request,outsiderToken);
 if(outsiderSetup.household.id===ownerBefore.household.id)throw new Error("independent Person unexpectedly shares the owner's Household");
 await openHouseholdWork(page);
 const manual=page.locator("summary").filter({hasText:"Choose a weekday myself (manual override)"});
 if(await manual.count()!==1)throw new Error("manual weekday encounter absent");
 await manual.click();
 const title="Fictional weekly household care "+Date.now();
 let sent=null;
 page.on("request",request=>{
  if(request.url().includes("principal_upsert_household_rhythm_api_v1")&&request.method()==="POST"){
   try{sent=request.postDataJSON()}catch{}
  }
 });
 const writerResponsePromise=page.waitForResponse(response=>response.url().includes("principal_upsert_household_rhythm_api_v1")&&response.request().method()==="POST");
 await page.getByLabel("Package",{exact:true}).selectOption("household.cleaning");
 await page.getByLabel("What repeats?",{exact:true}).fill(title);
 await page.getByLabel("Every",{exact:true}).selectOption("5");
 await page.getByLabel("Estimated minutes",{exact:true}).fill("30");
 await page.getByRole("button",{name:"Save weekly work",exact:true}).click();
 const writerResponse=await writerResponsePromise;
 const receipt=await writerResponse.json();
 if(!writerResponse.ok()||receipt?.contractVersion!=="principal_household_rhythm_authoring_v1"||!receipt.rhythm?.id||!receipt.rhythm?.stable_key)throw new Error("writer receipt contract failed");
 if(!sent||typeof sent!=="object")throw new Error("writer request payload was not captured");
 const setup=await read(page.request,token);
 if(!setup.rhythms.some(x=>x.id===receipt.rhythm.id&&x.stableKey===receipt.rhythm.stable_key))throw new Error("canonical readback identity failed");
 const beforeState=setup.rhythms.map(x=>({id:x.id,stableKey:x.stableKey})).sort((a,b)=>String(a.id).localeCompare(String(b.id))||String(a.stableKey).localeCompare(String(b.stableKey)));
 await page.reload({waitUntil:"networkidle"});
 if(await page.getByText(title,{exact:true}).count()!==1)throw new Error("reload presentation failed");
 await page.screenshot({path:root+"/home-desktop.png",fullPage:true});
 const outsiderCareInput={
  stableKey:"fictional-second-person-"+crypto.randomUUID(),
  area:"household",
  title:"Fictional independent care record",
  cadenceRule:"weekly",
  nextWindowStart:null,nextWindowEnd:null,
  expectedMinutes:15,protectionLevel:"protected",floorClass:3,
  interruptibility:"interruptible",principalRequired:true,blocksCapacity:true,
  reasonForFloor:"Fictional independent Person isolation witness.",
 };
 const outsiderCare=await rpc(outsider.request,outsiderToken,"principal_upsert_household_rhythm_api_v1",{p_input:outsiderCareInput});
 if(!outsiderCare.response.ok()||outsiderCare.data.contractVersion!=="principal_household_rhythm_authoring_v1"||!outsiderCare.data.rhythm?.id)throw new Error("independent signed Person care record creation failed");
 const [ownerIsolationRead,outsiderIsolationRead]=await Promise.all([
  read(page.request,token),read(outsider.request,outsiderToken),
 ]);
 if(!ownerIsolationRead.rhythms.some(x=>x.id===receipt.rhythm.id)||ownerIsolationRead.rhythms.some(x=>x.id===outsiderCare.data.rhythm.id))throw new Error("outsider care record crossed into the owner's canonical Household read");
 if(!outsiderIsolationRead.rhythms.some(x=>x.id===outsiderCare.data.rhythm.id)||outsiderIsolationRead.rhythms.some(x=>x.id===receipt.rhythm.id))throw new Error("owner care record crossed into the independent Person's canonical Household read");
 const guardedMemberResult=await rpc(page.request,token,"personal_household_upsert_member_self_api_v1",{
  p_input:{displayName:"Fictional denial target",relationship:"household member",requestKey:crypto.randomUUID()},
 });
 if(!guardedMemberResult.response.ok()||guardedMemberResult.data.ok!==true||!guardedMemberResult.data.member?.id)throw new Error("canonical denial-target member creation failed");
 const guardedMemberId=guardedMemberResult.data.member.id;
 const guardedInvite=await rpc(page.request,token,"household_identity_invite_create_self_api_v1",{p_member_id:guardedMemberId});
 const guardedToken=guardedInvite.data?.token;
 if(!guardedInvite.response.ok()||guardedInvite.data.ok!==true||typeof guardedToken!=="string"||!/^[0-9a-f]{64}$/.test(guardedToken))throw new Error("canonical denial-target invitation creation failed");
 const invitationBefore=await rpc(outsider.request,outsiderToken,"household_identity_invite_preview_self_api_v1",{p_token:guardedToken});
 if(!invitationBefore.response.ok()||invitationBefore.data.ok!==true||invitationBefore.data.state!=="pending")throw new Error("pending invitation baseline unavailable");
 const membersBefore=await rpc(page.request,token,"personal_household_members_self_api_v1",{});
 if(!membersBefore.response.ok()||membersBefore.data.ok!==true||!Array.isArray(membersBefore.data.members))throw new Error("canonical Household member read failed");
 const memberBefore=membersBefore.data.members.find(x=>x.id===guardedMemberId);
 if(!memberBefore||memberBefore.active!==true)throw new Error("denial-target member baseline unavailable");
 const unauthorized=await rpc(outsider.request,outsiderToken,"household_identity_invite_create_self_api_v1",{p_member_id:guardedMemberId});
 if(unauthorized.response.status()!==403)throw new Error("signed second Person owner-bound Household operation was not denied with 403");
 const invitationAfter=await rpc(outsider.request,outsiderToken,"household_identity_invite_preview_self_api_v1",{p_token:guardedToken});
 if(!invitationAfter.response.ok()||JSON.stringify({
   state:invitationAfter.data.state,invitedName:invitationAfter.data.invitedName,
   householdOwnerName:invitationAfter.data.householdOwnerName,expiresAt:invitationAfter.data.expiresAt,
 })!==JSON.stringify({
   state:invitationBefore.data.state,invitedName:invitationBefore.data.invitedName,
   householdOwnerName:invitationBefore.data.householdOwnerName,expiresAt:invitationBefore.data.expiresAt,
 }))throw new Error("signed second Person denial changed the pending invitation state");
 const membersAfter=await rpc(page.request,token,"personal_household_members_self_api_v1",{});
 const memberAfter=membersAfter.data?.members?.find(x=>x.id===guardedMemberId);
 if(!membersAfter.response.ok()||JSON.stringify(memberAfter)!==JSON.stringify(memberBefore))throw new Error("signed second Person denial changed the affected Household member state");
 const after=await read(page.request,token);
 const afterState=after.rhythms.map(x=>({id:x.id,stableKey:x.stableKey})).sort((a,b)=>String(a.id).localeCompare(String(b.id))||String(a.stableKey).localeCompare(String(b.stableKey)));
 if(JSON.stringify(afterState)!==JSON.stringify(beforeState))throw new Error("signed second Person denial changed owner's Household rhythm state");
 if(outsiderSetup.rhythms.some(x=>x.id===receipt.rhythm.id))throw new Error("owner Household rhythm appeared in independent Person readback");
 await page.setViewportSize({width:390,height:844});
 await page.reload({waitUntil:"networkidle"});
 if(await page.getByText(title,{exact:true}).count()!==1)throw new Error("mobile presentation failed");
 await page.screenshot({path:root+"/home-mobile.png",fullPage:true});
 fs.writeFileSync(root+"/browser-receipt.json",JSON.stringify({
  status:"passed",authenticated_navigation:"Atlas email OTP and Bookplate UI",genuine_distinct_GoTrue_sessions:true,
  household_invitation:"canonical_identity_only_acceptance",home_encounter:"ordinary Index to Household work",care_record_isolation:"two independently signed Persons read only their own canonical rhythms",
  writer_contract:"principal_household_rhythm_authoring_v1",rhythm_id:receipt.rhythm.id,
  stable_key:receipt.rhythm.stable_key,canonical_readback:"passed",reload_presentation:"passed",
  viewports:["desktop","mobile"],signed_permission_negative:"403_owner_bound_household_operation_denied",denial_invariants:"rhythm_invitation_member_state_unchanged",
  otp_persisted:false,invitation_token_persisted:false
 },null,2));
}finally{await browser.close()}
