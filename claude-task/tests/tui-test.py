#!/usr/bin/env python3
"""tui-test.py — runs claude-task-new in a pseudo-terminal with fake whiptail (its answers in
$FAKE_WT) and answers 'y' to the confirmation of claude-task add. Arguments: folder of the tests,
then the arguments of claude-task-new. Prints the terminal output; exit code of claude-task-new."""
import os, pty, select, sys, time

here = sys.argv[1]
pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.executable, [sys.executable, os.path.join(here, "..", "claude-task-new"), *sys.argv[2:]])
out, answered, end = b"", False, time.time() + 60
while time.time() < end:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        out += chunk
        if not answered and b"Register? [y/N]" in out:
            os.write(fd, b"y\r")
            answered = True
else:
    os.kill(pid, 9)
_, status = os.waitpid(pid, 0)
sys.stdout.write(out.decode(errors="replace"))
sys.exit(os.WEXITSTATUS(status) if os.WIFEXITED(status) else 99)
