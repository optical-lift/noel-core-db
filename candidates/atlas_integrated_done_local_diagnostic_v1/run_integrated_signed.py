#!/usr/bin/env python3
"""Independent local lanes after the canonical schema clone restore; not a release gate."""
import argparse
import re
import subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
HERE=Path(__file__).resolve().parent

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--artifacts-dir",required=True)
    args=p.parse_args()
    if not re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url):
        raise SystemExit("Refuse nonlocal DB")
    out=Path(args.artifacts_dir)
    lines=[]
    def run(name,path):
        receipt=out/(name+"-receipt.txt")
        if receipt.exists(): raise SystemExit("Refuse reuse of existing receipt")
        log=out/(name+".log")
        with log.open("w") as stream:
            r=subprocess.run(["python3","-u",str(path),"--db-url",args.db_url,
                              "--output",str(receipt)],stdout=stream,stderr=subprocess.STDOUT)
        passed=r.returncode==0 and receipt.is_file() and receipt.read_text().startswith("PASS")
        lines.append(name+": "+("PASS" if passed else "FAILED"))
        print(lines[-1],flush=True)
        if not passed: print("\n".join(log.read_text().splitlines()[-18:]),flush=True)
        return passed
    # Canonical Event fixture actors are independent of C1 physical actors.
    event=run("event-schedule",ROOT/"scripts/validate-atlas-one-event-schedule-writer-signed-http.py")
    if event:
        run("shared-event-done",ROOT/"tests/held_native_person_shared_event_done_signed.py")
        run("event-linked-ordinary",HERE/"validate_event_linked_ordinary_signed.py")
    else:
        lines.extend(["shared-event-done: NOT RUN (scheduler prerequisite failed)",
                      "event-linked-ordinary: NOT RUN (scheduler prerequisite failed)"])
    run("physical-downstream",HERE/"validate_physical_downstream_signed.py")
    (out/"integrated-diagnostic-status.txt").write_text("\n".join(lines)+"\n")
    print("Focused local diagnostics only; legacy parity, specialized care, historical reconciliation and release gates not established.")
    return 0 if all(line.endswith(": PASS") for line in lines) else 1

if __name__=="__main__": raise SystemExit(main())
