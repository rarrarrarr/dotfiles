"""Run guard_shell.py against guard_shell_cases.txt.

Each line of the cases file: expected decision (deny, ask or none), a tab,
then a command. Usage: python -I guard_shell_test.py
"""
import json
import pathlib
import subprocess
import sys

here = pathlib.Path(__file__).resolve().parent
hook = [sys.executable, "-I", str(here / "guard_shell.py")]
fails = 0
for line in (here / "guard_shell_cases.txt").read_text(encoding="utf-8").splitlines():
    if not line.strip():
        continue
    want, _, cmd = line.partition("\t")
    if not cmd:
        want, cmd = "none", line
    inp = json.dumps({"tool_name": "Bash", "tool_input": {"command": cmd}})
    out = subprocess.run(hook, input=inp.encode(), capture_output=True).stdout
    got = json.loads(out)["hookSpecificOutput"]["permissionDecision"] if out.strip() else "none"
    ok = got == want
    fails += not ok
    print("%s want=%-4s got=%-4s %s" % ("ok  " if ok else "FAIL", want, got, cmd))
print("failures:", fails)
sys.exit(1 if fails else 0)
