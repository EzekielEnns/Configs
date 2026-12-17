"""oc2pi: carry an OpenCode session on in Pi.

    oc2pi SESSION_ID          export it from OpenCode and write a Pi session
    oc2pi --file EXPORT.json  the same from `opencode session export` output

Pi gets the last finished compaction's summary plus every message after the point it kept,
as plain conversation: the user's messages, the assistant's text, and each tool call as a
short "ran X -> output" note (OpenCode's tools don't map onto Pi's). Thinking is dropped.
Prints the command that resumes it: `pi --session FILE` in the session's folder.
"""
import json
import os
import secrets
import subprocess
import sys
import time
import uuid
from datetime import datetime, timezone

MODEL = os.environ.get("OC2PI_MODEL", "deepseek/deepseek-v4.1-flash-1214")
OUT_CAP = 1500  # chars of each tool's output to keep (head and tail)


def iso(ms):
    return datetime.fromtimestamp(ms / 1000, timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def cap(text, n=OUT_CAP):
    text = text.strip()
    if len(text) <= n:
        return text
    return f"{text[: n * 2 // 3]}\n…({len(text) - n} chars cut)…\n{text[-n // 3:]}"


def texts(content):
    if isinstance(content, str):
        return content
    return "\n".join(c.get("text", "") for c in content or [] if isinstance(c, dict) and c.get("type") == "text")


def tool_note(part):
    st = part.get("state") or {}
    inp = st.get("input") or {}
    what = inp.get("command") or inp.get("path") or inp.get("filePath") or inp.get("query") or inp.get("url")
    if not what:
        what = json.dumps(inp)[:300]
    if part.get("name") in ("edit", "write"):
        out = "(file changed)" if st.get("status") == "completed" else cap(texts(st.get("content")), 400)
    else:
        out = cap(texts(st.get("content")))
    status = "" if st.get("status") == "completed" else f" [{st.get('status')}]"
    return f"[{part.get('name')}{status}: {str(what)[:400]}]\n{out}".rstrip()


def convert(export):
    msgs = export["messages"]
    start, summary = 0, None
    for i, m in enumerate(msgs):
        if m.get("type") == "compaction" and m.get("status") == "completed" and m.get("summary"):
            summary = m["summary"]
            keep = (m.get("metadata") or {}).get("keepID")
            ids = [x.get("id") for x in msgs]
            start = ids.index(keep) if keep in ids else i + 1
    turns = []  # (role, text, ms)
    if summary:
        turns.append(("user", "This session continues one from OpenCode. Summary of the earlier part:\n\n" + summary, msgs[0]["time"]["created"]))
    for m in msgs[start:]:
        t, ms = m.get("type"), (m.get("time") or {}).get("created", 0)
        if t == "user":
            turns.append(("user", m.get("text") or texts(m.get("content")), ms))
        elif t == "synthetic":
            turns.append(("user", f"[background result] {cap(m.get('text', ''))}", ms))
        elif t == "assistant":
            parts = []
            for c in m.get("content") or []:
                if c.get("type") == "text" and c.get("text", "").strip():
                    parts.append(c["text"].strip())
                elif c.get("type") == "tool":
                    parts.append(tool_note(c))
            if parts:
                turns.append(("assistant", "\n\n".join(parts), ms))
    # Merge runs of the same role, so the conversation alternates.
    merged = []
    for role, text, ms in turns:
        if not text.strip():
            continue
        if merged and merged[-1][0] == role:
            merged[-1] = (role, merged[-1][1] + "\n\n" + text, merged[-1][2])
        else:
            merged.append((role, text, ms))
    if merged and merged[-1][0] == "user":
        merged.append(("assistant", "Caught up on the session moved from OpenCode. What's next?", merged[-1][2] + 1))
    return merged


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__.strip())
        sys.exit(2)
    if args[0] == "--file":
        export = json.load(open(args[1]))
    else:
        out = subprocess.run(["opencode", "session", "export", args[0]], capture_output=True, text=True)
        if out.returncode != 0 or not out.stdout.strip():
            sys.exit(f"oc2pi: opencode session export failed: {out.stderr.strip()[:300]}")
        export = json.loads(out.stdout)
    info = export.get("info") or {}
    cwd = (info.get("location") or {}).get("directory") or info.get("directory") or os.getcwd()
    turns = convert(export)
    sid = str(uuid.uuid4())
    now = int(time.time() * 1000)
    folder = os.path.join(os.path.expanduser("~/.pi/agent/sessions"), "--" + cwd.lstrip("/").replace("/", "-").replace(":", "-") + "--")
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, f"{iso(now).replace(':', '-').replace('.', '-')}_{sid}.jsonl")
    lines = [{"type": "session", "version": 3, "id": sid, "timestamp": iso(now), "cwd": cwd}]
    parent = secrets.token_hex(4)
    lines.append({"type": "model_change", "id": parent, "parentId": None, "timestamp": iso(now), "provider": "openrouter", "modelId": MODEL})
    if info.get("title"):
        eid = secrets.token_hex(4)
        lines.append({"type": "session_info", "id": eid, "parentId": parent, "timestamp": iso(now), "name": info["title"]})
        parent = eid
    for role, text, ms in turns:
        eid = secrets.token_hex(4)
        msg = {"role": role, "content": [{"type": "text", "text": text}], "timestamp": ms}
        if role == "assistant":
            msg.update({
                "api": "openai-completions", "provider": "openrouter", "model": MODEL, "stopReason": "stop",
                "usage": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "totalTokens": 0,
                          "cost": {"total": 0, "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0}},
            })
        lines.append({"type": "message", "id": eid, "parentId": parent, "timestamp": iso(ms or now), "message": msg})
        parent = eid
    with open(path, "w") as f:
        for line in lines:
            f.write(json.dumps(line) + "\n")
    chars = sum(len(t[1]) for t in turns)
    print(f"Wrote {len(turns)} messages (~{chars // 4000}k tokens) to {path}")
    print(f"Resume it:  cd {cwd} && pi --session {path}")


if __name__ == "__main__":
    main()
