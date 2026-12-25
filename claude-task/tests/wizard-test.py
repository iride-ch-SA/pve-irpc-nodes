#!/usr/bin/env python3
"""wizard-test.py — drives claude-task-new in a pseudo-terminal with the fake Claude Code: draft by
the agent, script accepted, review, file written and registered. Called by run-tests.sh with its
environment (CLAUDE_TASK_*, FAKE_*); argument: the folder of the tests. Exit 0 if the dialogue ends
as expected; the transcript goes to standard output on failure."""
import os, pty, re, select, sys, time

here = sys.argv[1]
os.environ["CLAUDE_TASK_BIN"] = os.path.join(here, "ct-wrapper")
os.environ["EDITOR"] = "true"
os.environ["PATH"] = "/usr/sbin:/usr/bin:/sbin:/bin"          # no glow: plain text output
STEPS = [  # (text awaited, answer)
    ("id: ", "disk-weekly"),
    ("goal: ", "check the disks every week"),
    ("Ask the agent for a draft", ""),
    ("Edit them?", ""),
    ("short description: ", ""),
    ("schedule: ", ""),
    ("Correct?", ""),
    ("until (YYYY-MM-DD HH:MM): ", ""),
    ("maximum duration", ""),
    ("authorization (read-only | listed): ", ""),
    ("save it as", "y"),
    ("edit it first?", ""),
    ("use script (name, empty to end): ", ""),
    ("notify (problems | always | never): ", ""),
    ("Ask the agent to review", "y"),
    ("Edit the file before writing it?", ""),
    ("Write ", ""),
    ("Register?", "y"),
]

pid, fd = pty.fork()
if pid == 0:
    os.execv("/bin/bash", ["bash", os.path.join(here, "..", "claude-task-new")])
out, pos = b"", 0


def wait(text, limit=20):
    global out, pos
    end = time.time() + limit
    while time.time() < end:
        i = out.find(text.encode(), pos)
        if i >= 0:
            pos = i + len(text)
            return True
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                return False
            if not chunk:
                return False
            out += chunk
    return False


ok = True
for text, answer in STEPS:
    if not wait(text):
        print(f"not seen: {text!r}")
        ok = False
        break
    time.sleep(0.05)
    os.write(fd, (answer + "\r").encode())
if ok:
    ok = wait("registered")
if not ok:
    os.kill(pid, 9)
while True:  # rest of the output, until the end of the process
    r, _, _ = select.select([fd], [], [], 2)
    if not r:
        break
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    out += chunk
_, status = os.waitpid(pid, 0)
text = re.sub(r"\x1b\[[0-9;]*[a-zA-Z]", "", out.decode(errors="replace"))
for want in ("Notes of the agent", "proposed script disks.sh", "verdict: improve", "state the threshold"):
    if want not in text:
        print(f"missing in the dialogue: {want}")
        ok = False
if not ok:
    print(text)
sys.exit(0 if ok and os.WEXITSTATUS(status) == 0 else 1)
