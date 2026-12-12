#!/usr/bin/env python3
from __future__ import annotations
import argparse,re
from pathlib import Path
EXPECTED={"contract":"atlas_fictional_runtime_v1","atlas_sha":"a18118e0d475bc26d0d2bc18285cd84ad75869df","diagnostic_scope":"atlas_fictional_home_runtime_clone_only_v1","release_lane":"atlas","production_target":"zirqkouammpwxlqfbsvf"}
def parse(body:str)->dict[str,str]:
    found={}
    for line in body.splitlines():
        match=re.fullmatch(r"([a-z_]+):\s*([^\s]+)\s*",line)
        if not match: continue
        key,value=match.groups()
        if key in found and found[key]!=value: raise ValueError(f"conflicting duplicate field: {key}")
        found[key]=value
    if found!=EXPECTED: raise ValueError("request fields do not exactly match reviewed runtime contract")
    return found
def main():
    parser=argparse.ArgumentParser(); parser.add_argument("--body",type=Path,required=True); parser.add_argument("--output",type=Path,required=True); parser.add_argument("--title",required=True)
    args=parser.parse_args()
    if args.title != "Atlas fictional runtime: signed Home journey": raise ValueError("request title does not exactly match reviewed runtime contract")
    fields=parse(args.body.read_text())
    args.output.write_text("atlas_sha="+fields["atlas_sha"]+"\n")
if __name__=="__main__": main()
