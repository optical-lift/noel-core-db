#!/usr/bin/env python3
"""Configure the generated LOCAL Supabase OAuth project, never hosted settings."""
import re, sys
from pathlib import Path
def configure(p):
    s=p.read_text()
    def set_section(section,key,value):
        nonlocal s
        pat=r"(?ms)(^\["+re.escape(section)+r"\]\s*\n)(.*?)(?=^\[|\Z)"
        m=re.search(pat,s)
        if not m:
            s+="\n["+section+"]\n"+key+" = "+value+"\n"
            return
        body=m.group(2)
        body,n=re.subn(r"(?m)^"+re.escape(key)+r"\s*=.*$",key+" = "+value,body)
        if not n: body=body.rstrip()+"\n"+key+" = "+value+"\n\n"
        s=s[:m.start(2)]+body+s[m.end(2):]
    set_section("auth","site_url",'"http://127.0.0.1:3000"')
    set_section("auth.oauth_server","enabled","true")
    set_section("auth.oauth_server","authorization_url_path",'"/oauth/consent"')
    set_section("auth.oauth_server","allow_dynamic_registration","false")
    p.write_text(s)
if __name__=="__main__": configure(Path(sys.argv[1]))
