"""Fictional signed fixture extension; use only within established disposable Radio journey."""
import json

def exercise_identity(http,tokens,program,publication,receipt,require,uid):
    read="/rest/v1/rpc/titus_radio_collection_identity_self_api_v1"
    change="/rest/v1/rpc/titus_radio_change_collection_identity_self_api_v1"
    def call(path,args,role="publisher-a",deny=None):
        code,raw=http.call(path,args,tokens[role] if role else None)
        x=json.loads(raw)
        if deny:
            require(code>=400 and x.get("code")==deny,"editorial denial "+deny)
            return None
        require(code==200,"editorial source response "+str(code))
        return x
    base={"p_program_id":program,"p_publication_id":None,"p_expected_revision":0,"p_request_id":uid(),
          "p_publisher_label":"Fictional publisher","p_cover_publication_id":publication if any(s["role"]=="cover_art" for s in receipt["slots"]) else None,
          "p_kind":None,"p_series":None}
    owner=call(read,{"p_program_id":program,"p_view":"owner"})
    require(owner["settings"]["revision"]==0 and owner["settings"]["publisherLabel"] is None,"no invented identity")
    for role in ("publisher-b","listener","outsider"):
        call(change,base,role,"42501")
        call(read,{"p_program_id":program,"p_view":"owner"},role,"42501")
        call(read,{"p_program_id":program,"p_view":"listener"},role,"42501")
    call(change,{**base,"p_cover_publication_id":uid()},deny="42501")
    saved=call(change,base)
    require(saved["fields"]["revision"]==1 and call(change,base)==saved,"exact idempotent program identity")
    call(change,{**base,"p_request_id":uid()},deny="23505")
    rec={**base,"p_publication_id":publication,"p_request_id":uid(),"p_publisher_label":None,"p_cover_publication_id":None,"p_kind":"audiobook","p_series":"Fictional series"}
    call(change,{**rec,"p_kind":"invalid"},deny="22023")
    written=call(change,rec)
    require(written["fields"]["kind"]=="audiobook" and written["fields"]["series"]=="Fictional series","explicit kind and series")
    owner=call(read,{"p_program_id":program,"p_view":"owner"})
    require(owner["settings"]==saved["fields"] and next(r["fields"] for r in owner["recordings"] if r["publicationId"]==publication)==written["fields"],"owner projection")
    def after_subscribe():
        visible=call(read,{"p_program_id":program,"p_view":"listener"},"listener")
        require(visible["settings"]==saved["fields"] and any(r["publicationId"]==publication and r["fields"]==written["fields"] for r in visible["recordings"]),"signed subscriber projection")
        call(read,{"p_program_id":program,"p_view":"listener"},"outsider","42501")
    def after_end():
        call(read,{"p_program_id":program,"p_view":"listener"},"listener","42501")
    return after_subscribe,after_end
