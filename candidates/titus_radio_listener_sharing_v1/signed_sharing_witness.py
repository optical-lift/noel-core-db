"""Additional sharing assertions in the existing disposable signed Radio journey."""
import json
import subprocess
import time
import urllib.parse

def require_direct_relay_denied(send, require, label, pause=time.sleep):
    """Retry only identical read-only denial probes on transient transport errors.
    No successful response, timeout or 5xx is ever accepted as denial.
    """
    for attempt in range(3):
        try:
            status, raw = send()
        except TimeoutError:
            print(label + ": timeout on attempt " + str(attempt+1), flush=True)
            if attempt == 2:
                raise
            pause(2**attempt)
            continue
        if status in (400,401,403,404):
            return
        # Do not print a response body: it might contain protected metadata.
        code = "unclassified"
        try:
            value = json.loads(raw)
            if isinstance(value, dict):
                candidate = value.get("code")
                if isinstance(candidate,str) and (candidate in ("unavailable","unexpected_failure") or (len(candidate)==5 and candidate.isascii() and candidate.isalnum()) or (candidate.startswith("PGRST") and candidate[5:].isdigit() and len(candidate)==8)):
                    code=candidate
        except (ValueError,UnicodeError,TypeError):
            pass
        print(label + ": HTTP " + str(status) + "; code=" + code + "; attempt=" + str(attempt+1), flush=True)
        if status not in (500,502,503,504) or attempt == 2:
            require(False,label + ": denial not established; HTTP " + str(status))
            return
        pause(2**attempt)

def exercise_sharing(api, native, http, tokens, program, publication, receipt, directory, require, uid, identity_check=None):
    # Read only local ephemeral CLI credentials. Never accept hosted credentials,
    # print the key, or use it to perform owner commands.
    require(api=="http://127.0.0.1:55321","local sharing witness only")
    values={}
    for line in subprocess.run(["supabase","status","-o","env"],check=True,capture_output=True,text=True).stdout.splitlines():
        if "=" in line:
            key,value=line.split("=",1); values[key.strip()]=value.strip().strip('"')
    relay=values.get("SERVICE_ROLE_KEY") or values.get("SUPABASE_SERVICE_ROLE_KEY")
    require(bool(relay),"local relay credential required")
    anon=values.get("ANON_KEY") or values.get("SUPABASE_ANON_KEY")
    require(bool(anon),"local anonymous credential required")
    endpoint="/rest/v1/rpc/titus_radio_share_settings_self_api_v1"
    page_path="/rest/v1/rpc/titus_radio_shared_listener_page_api_v1"
    asset_path="/rest/v1/rpc/titus_radio_shared_listener_asset_api_v1"
    def setting(scope,target,mode=None,revision=None,role="publisher-a",deny=None):
        code,raw=http.call(endpoint,{"p_scope":scope,"p_target_id":target,"p_mode":mode,"p_expected_revision":revision},tokens[role])
        x=json.loads(raw)
        if deny:
            require(code>=400 and x.get("code")==deny,"owner sharing denial "+deny)
            return None
        require(code==200 and x["scope"]==scope and x["targetId"]==target,"owner sharing receipt")
        return x
    def relay_call(path,args):
        code,raw=native.request(api,relay,path,"POST",relay,json.dumps(args).encode(),"application/json",{})
        require(code==200,"relay request failed "+str(code))
        return json.loads(raw)
    def read_range(key,path,slot,n,allowed):
        # The pinned native client always emits Content-Type, even on GET.
        # Use a real MIME string, and never count transient HTTP errors as denial.
        for attempt in range(3):
            try:
                status,raw=native.request(api,key,path,"GET",key,None,slot["mimeType"],{"Range":f"bytes=0-{n-1}"})
            except TimeoutError:
                if attempt==2: raise
                time.sleep(2**attempt)
                continue
            if status in (500,502,503,504) and attempt<2:
                time.sleep(2**attempt)
                continue
            if allowed: require(status==206,"relay exact range HTTP "+str(status))
            else: require(status in (400,401,403,404),"anonymous direct private Storage denial HTTP "+str(status))
            return raw
        raise AssertionError("bounded range request exhausted")
    def check_identity(key,state):
        if identity_check is not None: identity_check(relay_call,key,state)
    def page(key): return relay_call(page_path,{"p_share_key":key})
    def permit(key,pub,slot): return relay_call(asset_path,{"p_share_key":key,"p_publication_id":pub,"p_slot_id":slot})
    require(setting("recording",publication)["mode"]=="private","existing recording private by default")
    require(setting("program",program)["shareKey"] is None,"existing program private by default")
    for role in ("publisher-b","listener","outsider"):
        setting("recording",publication,"unlisted",0,role,"42501")
        setting("program",program,"public",0,role,"42501")
    unknown=uid()
    require(page(unknown) is None,"unknown key cannot disclose metadata")
    check_identity(unknown,"denied")
    require(permit(uid(),publication,receipt["slots"][0]["slotId"]) is None,"unknown key cannot disclose asset")
    recording=setting("recording",publication,"unlisted",0)
    key=recording["shareKey"]; require(recording["revision"]==1 and bool(key),"explicit unlisted recording")
    require(setting("recording",publication,"unlisted",1)==recording,"same-mode replay")
    setting("recording",publication,"public",0,deny="23505")
    shared=page(key)
    check_identity(key,"visible")
    require(shared["scope"]=="recording" and shared["mode"]=="unlisted" and len(shared["recordings"])==1 and shared["recordings"][0]["publicationId"]==publication,"unlisted shared page")
    expected={s["slotId"]:s for s in receipt["slots"] if s["role"] in ("continuous_audio","class_audio","cover_art","companion_pdf","publication_metadata")}
    require({m["slotId"] for m in shared["recordings"][0]["members"]}==set(expected),"exact share member projection")
    for slot in expected.values():
        sid=slot["slotId"]; p=permit(key,publication,sid)
        require(p["artifactSha256"]==slot["sha256"] and p["byteSize"]==slot["byteSize"] and p["role"]==slot["role"],"exact relay permit")
        require(permit(key,uid(),sid) is None and permit(key,publication,uid()) is None,"cross-publication and unknown slot denied")
        path="/storage/v1/object/authenticated/"+p["storageBucket"]+"/"+urllib.parse.quote(p["storagePath"],safe="/")
        original=(directory/slot["name"]).read_bytes(); n=min(128,len(original))
        raw=read_range(relay,path,slot,n,True)
        require(raw==original[:n],"relay exact range bytes")
        read_range(anon,path,slot,n,False)
    for path in (page_path,asset_path):
        body={"p_share_key":key}
        if path==asset_path:body.update(p_publication_id=publication,p_slot_id=next(iter(expected)))
        for role in (None,"listener","publisher-b"):
            require_direct_relay_denied(
                lambda: http.call(path,body,tokens[role] if role else None),
                require,"direct relay RPC forbidden ("+("page" if path==page_path else "asset")+", "+(role or "anon")+")")
    public_program=setting("program",program,"public",0)
    pk=public_program["shareKey"]
    require(page(pk)["recordings"]==[],"public program cannot list unlisted recordings")
    check_identity(pk,"empty")
    require(permit(pk,publication,next(iter(expected))) is None,"public program cannot deliver unlisted audio")
    unlisted_program=setting("program",program,"unlisted",1)
    uk=unlisted_program["shareKey"]
    require(page(pk) is None and len(page(uk)["recordings"])==1,"unlisted program lists explicit unlisted recordings; old key invalid")
    check_identity(pk,"denied")
    check_identity(uk,"visible")
    public=setting("recording",publication,"public",1); new_key=public["shareKey"]
    require(page(key) is None and page(new_key)["mode"]=="public","recording mode rotates link")
    check_identity(key,"denied")
    check_identity(new_key,"visible")
    require(page(uk)["recordings"][0]["shareKey"]==new_key,"program current recording key")
    require(permit(uk,publication,next(iter(expected))) is not None,"program authorizes explicitly shared member")
    private=setting("recording",publication,"private",2)
    require(private["shareKey"] is None and page(new_key) is None and page(uk)["recordings"]==[],"private revocation and program exclusion")
    check_identity(new_key,"denied")
    check_identity(uk,"empty")
    require(permit(new_key,publication,next(iter(expected))) is None and permit(uk,publication,next(iter(expected))) is None,"private recording denies old recording and program media routes")
    active=setting("recording",publication,"unlisted",3)
    active_key=active["shareKey"]
    require(active_key not in (key,new_key) and page(active_key) is not None,"new link after revocation")
    check_identity(active_key,"visible")
    require(setting("program",program,"private",2)["shareKey"] is None and page(uk) is None,"program link revoked")
    check_identity(uk,"denied")
    print("PASS signed sharing settings, relay exact ranges, direct denial and program filtering",flush=True)
    def after_withdrawal():
        require(page(active_key) is None,"withdrawn recording link denied")
        check_identity(active_key,"denied")
        require(permit(active_key,publication,next(iter(expected))) is None,"withdrawn recording asset denied")
        print("PASS publication withdrawal also revokes active shared delivery",flush=True)
    return after_withdrawal
