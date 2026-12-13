#!/usr/bin/env python3
import copy, importlib.util
from pathlib import Path
spec=importlib.util.spec_from_file_location("gate",Path(__file__).with_name("compare-neim-v1-acl.py"))
g=importlib.util.module_from_spec(spec);spec.loader.exec_module(g)
s={sig:{"signature":sig,"present":True,"owner":"postgres","security_definer":True,"configuration":['search_path=""'],"body_md5":"a"*32,"anon_execute":False,"authenticated_execute":True,"service_execute":False,"acl":[g.entry("authenticated"),g.entry("postgres")]} for sig in g.TARGETS}
assert g.action(s,s,True)=="match"
assert g.action(s,s,False)=="match"
for role in sorted(g.EXTRA):
 c=copy.deepcopy(s)
 for x in c.values():
  x["acl"].append(g.entry(role))
  x["acl"].sort(key=lambda a:a["grantee"])
  x["anon_execute"]=role in ("PUBLIC","anon")
  x["service_execute"]=role in ("PUBLIC","service_role")
 assert g.action(s,c,True)=="repair"
 try:g.action(s,c,False)
 except AssertionError:pass
 else:raise AssertionError("repair allowed after")
def rejects(src,clone):
 try:g.action(src,clone,True)
 except AssertionError:return
 raise AssertionError("unsafe difference accepted")
for key,val in [("body_md5","b"*32),("owner","other"),("configuration",[]),("anon_execute",True),("authenticated_execute",False),("service_execute",True)]:
 c=copy.deepcopy(s);next(iter(c.values()))[key]=val;rejects(s,c)
c=copy.deepcopy(s);next(iter(c.values()))["acl"].append(g.entry("custom"));rejects(s,c)
c=copy.deepcopy(s);a=g.entry("anon");a["grantable"]=True;next(iter(c.values()))["acl"].append(a);rejects(s,c)
c=copy.deepcopy(s);next(iter(c.values()))["acl"].remove(g.entry("authenticated"));rejects(s,c)
c=copy.deepcopy(s);next(iter(c.values()))["anon_execute"]=True;rejects(c,c)
print("PASS exact v1 ACL parity gate: extras only; source drift, body, owner, effective inheritance and grant options fail closed")
