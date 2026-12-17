"""Live turn timer for `opencode mini`, shown as the Rex pane's label.

Mini has no elapsed clock (only a spinner), so this follows OpenCode's event stream for one
session and labels the pane: "⏱ 1:12" while a turn runs, then "✓ 1:34 · $0.002" (or ✗ for
a failure, ■ when stopped). Outside Rex it sets the terminal title instead. The `opencode`
shell function (configs/opencode.nix) starts it next to mini and stops it when mini exits,
which puts the pane's old label back.

usage: oc-timer SESSION_ID
"""

import json
import os
import signal
import subprocess
import sys
import threading
import time

SESSION = sys.argv[1]
BLOCK = os.environ.get("REX_BLOCK")

lock = threading.Lock()
started = None  # monotonic time the running turn began, or None when idle
cost = 0.0  # the session's total cost so far, from session.usage.updated
cost_at_start = 0.0


def rex_label(block):
    out = subprocess.run(["rex", "block", "inspect", block], capture_output=True, text=True)
    for line in out.stdout.splitlines():
        if line.startswith("label:"):
            return line.split(":", 1)[1].strip()
    return None


def show(text):
    if BLOCK:
        subprocess.run(["rex", "block", "rename", BLOCK, text], capture_output=True)
    else:
        try:
            with open("/dev/tty", "w") as tty:
                tty.write(f"\033]2;{text}\007")
        except OSError:
            pass


def clock(seconds):
    m, s = divmod(int(seconds), 60)
    h, m = divmod(m, 60)
    return f"{h}:{m:02}:{s:02}" if h else f"{m}:{s:02}"


def tick(stop):
    while True:
        # The shell that started us is gone (its pane was closed before mini could stop us).
        if os.getppid() == 1:
            stop()
        with lock:
            t = started
        if t is not None:
            show(f"⏱ {clock(time.monotonic() - t)}")
        time.sleep(1)


def follow(events):
    global started, cost, cost_at_start
    marks = {"succeeded": "✓", "failed": "✗", "interrupted": "■"}
    for line in events.stdout:
        if not line.startswith("data:"):
            continue
        try:
            event = json.loads(line[5:])
        except ValueError:
            continue
        data = event.get("data") or {}
        if data.get("sessionID") != SESSION:
            continue
        kind = event.get("type", "")
        if kind == "session.usage.updated":
            cost = float(data.get("cost") or 0)
        elif kind == "session.execution.started":
            with lock:
                started, cost_at_start = time.monotonic(), cost
            show("⏱ 0:00")
        elif kind.startswith("session.execution.") and kind.rsplit(".", 1)[1] in marks:
            with lock:
                took, started = (time.monotonic() - started if started else 0), None
            spent = cost - cost_at_start
            mark = marks[kind.rsplit(".", 1)[1]]
            show(f"{mark} {clock(took)}" + (f" · ${spent:.3f}" if spent > 0 else ""))


def main():
    old = rex_label(BLOCK) if BLOCK else None
    events = None

    def stop(*_):
        if events:
            events.terminate()
        if old is not None:
            show(old)
        os._exit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGHUP, stop)
    signal.signal(signal.SIGINT, signal.SIG_IGN)  # ctrl-c belongs to mini
    show("oc")
    threading.Thread(target=tick, args=(stop,), daemon=True).start()
    while True:  # reconnect if the background service restarts
        events = subprocess.Popen(
            ["opencode", "api", "GET", "/api/event"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
        )
        follow(events)
        time.sleep(2)


main()
