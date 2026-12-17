"""Store a secret for OpenCode's shell without anyone seeing it.

  oc-secret NAME        ask for NAME's value (hidden) and store it
  oc-secret --list      names stored so far
  oc-secret --rm NAME   delete one

OpenCode (experimental.env_secrets) puts stored secrets in its shell commands' environment
as $NAME and scrubs their values from tool output, so the agent can use a key it never
sees. The value goes from this prompt to the local service over HTTP, never through argv,
the chat or a file. Without a terminal (run by the agent), it opens a Rex pane below for
the prompt and waits for it.
"""

import base64
import getpass
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

NAME = re.compile(r"^[A-Z_][A-Z0-9_]*$")


def service():
    """The local service's URL and auth header, starting it if needed."""
    out = subprocess.run(["opencode", "service", "status"], capture_output=True, text=True)
    url = next((w for w in out.stdout.split() if w.startswith("http")), None)
    if not url:
        subprocess.run(["opencode", "service", "start"], capture_output=True)
        out = subprocess.run(["opencode", "service", "status"], capture_output=True, text=True)
        url = next((w for w in out.stdout.split() if w.startswith("http")), None)
    if not url:
        sys.exit("oc-secret: the OpenCode service isn't running (opencode service start)")
    # Release builds keep it in service-prod.json; service.json is older builds'.
    conf = os.path.expanduser("~/.config/opencode")
    path = next((os.path.join(conf, n) for n in ("service-prod.json", "service.json")
                 if os.path.exists(os.path.join(conf, n))), None)
    if not path:
        sys.exit("oc-secret: no service password file in ~/.config/opencode")
    with open(path) as f:
        password = json.load(f).get("password", "")
    token = base64.b64encode(f"opencode:{password}".encode()).decode()
    return url.rstrip("/"), {"Authorization": f"Basic {token}", "Content-Type": "application/json"}


def call(method, path, body=None):
    url, headers = service()
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        # Error bodies are the server's own messages; they never echo a secret's value.
        sys.exit(f"oc-secret: {method} failed: HTTP {e.code} {e.read().decode(errors='replace')[:300]}")


def names():
    """Stored secrets' names (the API never returns values)."""
    found = call("GET", "/api/experimental/secret") or {}
    return [s.get("name") for s in found.get("data", [])]


def in_pane(name):
    """No terminal here: prompt in a Rex pane below and wait for it."""
    block = os.environ.get("REX_BLOCK")
    if not block:
        sys.exit(f"oc-secret: no terminal to ask in; run `oc-secret {name}` in a terminal")
    new = subprocess.run(
        ["rex", "split", "-s", block, "-b", block, "--split=below", "--ratio", "25",
         "--label", "secret", "--", os.environ.get("OC_SECRET_BIN", "oc-secret"), name],
        capture_output=True, text=True,
    ).stdout.strip()
    if not new:
        sys.exit("oc-secret: couldn't open a Rex pane")
    print(f"Asked for {name} in a pane below; waiting.", flush=True)
    done = subprocess.run(["rex", "wait", "-s", block, new, "--for", "9m"], capture_output=True, text=True)
    subprocess.run(["rex", "block", "close", "-s", block, new], capture_output=True)
    stored = name in names()
    print(f"{name}: {'set' if stored else 'NOT set'}")
    sys.exit(0 if stored else 1 if done.returncode == 0 else 4)


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return
    if argv[0] == "--list":
        print("\n".join(names()) or "(none)")
        return
    if argv[0] == "--rm":
        if len(argv) != 2:
            sys.exit("usage: oc-secret --rm NAME")
        q = urllib.parse.urlencode({"name": argv[1], "scope": "global"})
        call("DELETE", f"/api/experimental/secret?{q}")
        print(f"removed {argv[1]}")
        return
    name = argv[0]
    if not NAME.match(name):
        sys.exit("oc-secret: NAME must be upper case letters, digits and _ (like OPENAI_API_KEY)")
    if not sys.stdin.isatty():
        in_pane(name)
    value = getpass.getpass(f"{name} (hidden, Enter to store): ")
    if not value:
        sys.exit("oc-secret: empty, nothing stored")
    call("PUT", "/api/experimental/secret", {"name": name, "value": value, "scope": "global"})
    del value
    print(f"stored {name}; OpenCode's shell has it as ${name}")


if __name__ == "__main__":
    main(sys.argv[1:])
